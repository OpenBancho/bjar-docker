package com.osuserverlist.shared.database;

import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.List;

import javax.sql.DataSource;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

/**
 * The numbered changes of the database, which bancho.jar and lazer.jar share.
 *
 * <p>Each server has a list of its own, and the table {@code database_changes} says which ones were made. Only one server
 * changes the database at a time. A change that fails keeps the server from starting: running on with half a table loses data.
 *
 * <p>MySQL cannot take back a change to a table, so write every change in a way that it can run a second time.
 */
public final class DatabaseChanges {

    private static final Logger logger = LoggerFactory.getLogger(DatabaseChanges.class);

    /** How long to wait for the other server. Rebuilding a big table takes minutes. */
    private static final int WAIT_SECONDS = 600;

    /** @param version counts up from 1 and never changes once it was released */
    public record Change(int version, String name, Action action) {
    }

    public interface Action {
        void run(Connection connection, Statement statement) throws SQLException;
    }

    private DatabaseChanges() {
    }

    /** Makes the changes that are missing. {@code server} is the name the list is kept under. */
    public static void run(DataSource source, String server, List<Change> changes) throws SQLException {
        try (Connection connection = source.getConnection(); Statement statement = connection.createStatement()) {
            lock(statement);
            try {
                statement.executeUpdate("CREATE TABLE IF NOT EXISTS `database_changes` (`server` varchar(16) NOT NULL, `version` int NOT NULL,"
                        + " `name` varchar(200) NOT NULL, `made_at` timestamp NOT NULL DEFAULT CURRENT_TIMESTAMP,"
                        + " PRIMARY KEY (`server`, `version`)) ENGINE = InnoDB DEFAULT CHARSET = utf8mb4");
                int done = version(statement, server);
                for (Change change : changes) {
                    if (change.version() <= done) {
                        continue;
                    }
                    change.action().run(connection, statement);
                    statement.executeUpdate("INSERT INTO `database_changes` (`server`, `version`, `name`) VALUES ('" + server + "', "
                            + change.version() + ", '" + change.name().replace("'", "''") + "')");
                    logger.info("Changed the database: {} {}, {}", server, change.version(), change.name());
                }
            } finally {
                statement.executeQuery("SELECT RELEASE_LOCK('database_changes')").close();
            }
        }
    }

    /** Waits until the other server made its changes up to this one, because this server works with them. */
    public static void await(DataSource source, String server, int version) throws SQLException, InterruptedException {
        for (int second = 0; ; second++) {
            try (Connection connection = source.getConnection(); Statement statement = connection.createStatement()) {
                if (version(statement, server) >= version) {
                    return;
                }
            } catch (SQLException e) {
                // 1146: the table is not there yet
                if (e.getErrorCode() != 1146) {
                    throw e;
                }
            }
            if (second == 0) {
                logger.info("Waiting for {} to change the database", server);
            }
            if (second >= WAIT_SECONDS) {
                throw new SQLException("The database needs change " + version + " of " + server + ". Update and start " + server + " first");
            }
            Thread.sleep(1000);
        }
    }

    private static void lock(Statement statement) throws SQLException {
        try (ResultSet locked = statement.executeQuery("SELECT GET_LOCK('database_changes', " + WAIT_SECONDS + ")")) {
            if (!locked.next() || locked.getInt(1) != 1) {
                throw new SQLException("Another server has been changing the database for ten minutes");
            }
        }
    }

    private static int version(Statement statement, String server) throws SQLException {
        try (ResultSet found = statement.executeQuery("SELECT COALESCE(MAX(`version`), 0) FROM `database_changes` WHERE `server` = '" + server + "'")) {
            return found.next() ? found.getInt(1) : 0;
        }
    }

    public static void addColumn(Connection connection, Statement statement, String table, String column, String definition) throws SQLException {
        try (ResultSet found = connection.getMetaData().getColumns(connection.getCatalog(), null, table, column)) {
            if (!found.next()) {
                statement.executeUpdate("ALTER TABLE `" + table + "` ADD COLUMN `" + column + "` " + definition);
            }
        }
    }
}
